extends RefCounted
## The versus setup (DESIGN.md 5B): one dictionary, its limits, the race config it
## makes and the pay context it carries. Plain logic, no screens.
##
## setup keys:
##   place        a track id ("saltline", "lowtide", "grey")
##   layout       "laps" | "sprint" (point to point)
##   laps         1..10 (laps layout only)
##   opponents    1..11 computer drivers (phones start at 5)
##   difficulty   "rookie" | "pro" | "legend"
##   fairness     "open" (cars as they are) | "capped" (level cap enforced) | "balanced"
##   level_cap    "common".."odyssey", used by "capped" only
##   skills       true | false      gadgets  true | false
##   cars         "garage" (owned cars, career rules) | "showroom" (any car, pays nothing)
##   car          roster id
##   seed         int
##   device_class "phone" | "tablet" | "desktop" (optional): phones list 5 opponents at most
##
## to_config(setup) is the dictionary race/race.gd's Race.start() takes. Every
## value in range is a valid setup, so every combination starts a race: a car
## above the cap is swapped for the loaner (one level under the cap, as in career).

const EventRules := preload("res://games/unleashed/race/event_rules.gd")

const PLACES := ["saltline", "lowtide", "kiln", "grey"]
const LAYOUTS := ["laps", "sprint"]
const DIFFICULTIES := ["rookie", "pro", "legend"]
const FAIRNESS := ["open", "capped", "balanced"]
const CAPS := ["common", "rare", "epic", "legendary", "odyssey"]
const CARS_FROM := ["garage", "showroom"]
const LAPS_MIN := 1
const LAPS_MAX := 10
const OPPONENTS_MIN := 1
const OPPONENTS_MAX := 11
const OPPONENTS_PHONE := 5
## The most opponents a device tier lists (DESIGN.md 5B: 1 to 11, phones 5).
const OPPONENTS_MAX_PHONE := 5

const NAMES := {
	"laps": "Laps", "sprint": "Point to point",
	"rookie": "Rookie", "pro": "Pro", "legend": "Legend",
	"open": "Open", "capped": "Level cap", "balanced": "Balanced",
	"garage": "My garage", "showroom": "Showroom",
	"common": "Common", "rare": "Rare", "epic": "Epic", "legendary": "Legendary", "odyssey": "Odyssey",
	"grey": "Practice circuit", "saltline": "Saltline Causeway", "lowtide": "Lowtide Quarter",
	"kiln": "Kiln District",
}


static func opponents_max(device_class: String) -> int:
	return OPPONENTS_MAX_PHONE if device_class == "phone" else OPPONENTS_MAX


static func defaults(phone: bool = false, car: String = "blade") -> Dictionary:
	return {"place": "saltline", "layout": "laps", "laps": 3, "opponents": OPPONENTS_PHONE if phone else 7,
			"difficulty": "pro", "fairness": "open", "level_cap": "epic", "skills": true, "gadgets": true,
			"cars": "garage", "car": car, "seed": 1}


## The setup with every value brought into range (unknown words fall back to the default).
static func normalise(setup: Dictionary, places: Array = PLACES) -> Dictionary:
	var d := defaults()
	var out := d.duplicate()
	for k: String in d:
		if setup.has(k):
			out[k] = setup[k]
	out["place"] = out["place"] if str(out["place"]) in places else (places[0] if not places.is_empty() else d["place"])
	out["layout"] = out["layout"] if out["layout"] in LAYOUTS else d["layout"]
	out["laps"] = clampi(int(out["laps"]), LAPS_MIN, LAPS_MAX)
	out["device_class"] = str(setup.get("device_class", "desktop"))
	out["opponents"] = clampi(int(out["opponents"]), OPPONENTS_MIN, opponents_max(out["device_class"]))
	out["difficulty"] = out["difficulty"] if out["difficulty"] in DIFFICULTIES else d["difficulty"]
	out["fairness"] = out["fairness"] if out["fairness"] in FAIRNESS else d["fairness"]
	out["level_cap"] = out["level_cap"] if out["level_cap"] in CAPS else d["level_cap"]
	out["skills"] = bool(out["skills"])
	out["gadgets"] = bool(out["gadgets"])
	out["cars"] = out["cars"] if out["cars"] in CARS_FROM else d["cars"]
	out["car"] = str(out["car"])
	out["seed"] = int(out["seed"])
	return out


## "" when the setup is in range, else the first problem in words.
static func problem(setup: Dictionary) -> String:
	var n := normalise(setup, [str(setup.get("place", ""))])
	for k: String in ["layout", "difficulty", "fairness", "level_cap", "cars"]:
		if str(setup.get(k, n[k])) != str(n[k]):
			return "%s is not one of the choices" % k
	if int(setup.get("laps", n["laps"])) != int(n["laps"]):
		return "laps run from %d to %d" % [LAPS_MIN, LAPS_MAX]
	if int(setup.get("opponents", n["opponents"])) != int(n["opponents"]):
		return "opponents run from %d to %d" % [OPPONENTS_MIN, OPPONENTS_MAX]
	return ""


## Whether the capped level applies to this setup (the row is shown but idle otherwise).
static func cap_applies(setup: Dictionary) -> bool:
	return str(setup.get("fairness", "open")) == "capped"


## The car that will start: the chosen one, or the loaner when the cap refuses it.
static func resolve_car(setup: Dictionary) -> Dictionary:
	var s := normalise(setup, [str(setup.get("place", "saltline"))])
	var car := str(s["car"])
	if car.is_empty():
		car = "blade"
	if s["fairness"] == "capped":
		var rules := {"level_cap": s["level_cap"], "fairness": "capped", "drive_rule": "any"}
		var verdict := EventRules.check(car, rules)
		if not bool(verdict["ok"]) and not str(verdict["loaner"]).is_empty():
			return {"car": str(verdict["loaner"]), "loaner": true, "chosen": car}
	return {"car": car, "loaner": false, "chosen": car}


## The race config for Race.start().
static func to_config(setup: Dictionary) -> Dictionary:
	var s := normalise(setup, [str(setup.get("place", "saltline"))])
	var pick := resolve_car(s)
	var c := {
		"mode": "circuit", "layout": s["layout"], "laps": s["laps"], "difficulty": s["difficulty"],
		"track": s["place"], "seed": s["seed"], "player_car": pick["car"], "player_loaner": pick["loaner"],
		"grid": int(s["opponents"]) + 1, "fairness": s["fairness"],
		"skills": "on" if s["skills"] else "off", "gadgets": s["gadgets"],
		"event_type": "versus", "event_id": "versus", "showroom": s["cars"] == "showroom",
	}
	if s["fairness"] == "capped":
		c["level_cap"] = s["level_cap"]
	if s["layout"] == "sprint":
		c.erase("laps")
	return c


## Every setup the choices allow, over the given values of the three open ranges.
## One entry per distinct race: the cap only varies where it applies, laps only on a laps layout.
static func combinations(places: Array, cars: Array, laps: Array, opponents: Array) -> Array:
	var out: Array = []
	for place: String in places:
		for layout: String in LAYOUTS:
			for lap_n: int in (laps if layout == "laps" else [3]):
				for opp: int in opponents:
					for diff: String in DIFFICULTIES:
						for fair: String in FAIRNESS:
							for cap: String in (CAPS if fair == "capped" else ["epic"]):
								for skills: bool in [true, false]:
									for gadgets: bool in [true, false]:
										for from: String in CARS_FROM:
											for car: String in cars:
												out.append({"place": place, "layout": layout, "laps": lap_n, "opponents": opp,
														"difficulty": diff, "fairness": fair, "level_cap": cap, "skills": skills,
														"gadgets": gadgets, "cars": from, "car": car, "seed": 7})
	return out
