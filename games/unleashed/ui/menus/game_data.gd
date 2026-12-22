extends RefCounted
## The small interface the menus use to reach the other slices, each looked up
## by path at run time so the menus work while those slices are being built:
##   race      res://games/unleashed/race/race.gd        Race.start(config) -> Node, signal dismissed
##   economy   res://games/unleashed/economy/economy.gd  shared(): coins, embers, price, owns, why_not, purchase
##   profile   res://games/unleashed/progress/profile.gd shared().data, save()
##   career    res://games/unleashed/progress/career.gd  district_stars, district_unlocked, stars, event_id
##   admin     res://games/unleashed/progress/admin_loader.gd  make_trigger(), make_panel(economy)
##   tracks    res://games/unleashed/tracks/<id>/track.json
## When one is missing, the stub here answers instead (Blade owned, no coins,
## district 1 open) and the screens say so.

const PlaceReady := preload("res://games/unleashed/story/place_ready.gd")
const RACE := "res://games/unleashed/race/race.gd"
const ECONOMY := "res://games/unleashed/economy/economy.gd"
const PROFILE := "res://games/unleashed/progress/profile.gd"
const CAREER := "res://games/unleashed/progress/career.gd"
const ADMIN_LOADER := "res://games/unleashed/progress/admin_loader.gd"
const TRACKS_DIR := "res://games/unleashed/tracks"

const TRACK_NAMES := {
	"grey": "Practice circuit",
	"saltline": "Saltline Causeway",
	"lowtide": "Lowtide Quarter",
	"kiln": "Kiln District",
	"terrace": "Terrace Pass",
}
## DESIGN.md section 7: the six archetypes.
const CARS := [
	{"id": "blade", "name": "Blade", "level": "common", "coins": 0, "licence_embers": 0, "about": "Balanced coupe. The starter."},
	{"id": "pip", "name": "Pip", "level": "common", "coins": 4000, "licence_embers": 60, "about": "Tiny and nimble."},
	{"id": "ridge", "name": "Ridge", "level": "common", "coins": 8000, "licence_embers": 150, "about": "Raised rally wedge, happy on dirt."},
	{"id": "bruiser", "name": "Bruiser", "level": "common", "coins": 9000, "licence_embers": 150, "about": "Heavy. Built to ram."},
	{"id": "vapor", "name": "Vapor", "level": "rare", "coins": 16000, "licence_embers": 350, "about": "Long, low and the fastest."},
	{"id": "arc", "name": "Arc", "level": "rare", "coins": 20000, "licence_embers": 450, "about": "Wide, low track special."},
]
const DISTRICTS := 5
const EVENTS_PER_DISTRICT := 6
const UNLOCK_STARS := 10

static var _stub_profile := {"owned_cars": ["blade"], "licences": [], "last": {"car": "blade"}, "career": {"stars": {}}}


## True when the file is in the pack and its script loads (a slice mid-edit
## with a parse error counts as missing, so the menus keep working).
static func has(path: String) -> bool:
	if not ResourceLoader.exists(path):
		return false
	if path.ends_with(".gd"):
		var script := load(path) as Script
		return script != null and script.can_instantiate()
	return true


static func race_available() -> bool:
	return has(RACE)


## The economy object, or null when that slice is not in the pack.
static func economy() -> RefCounted:
	if not has(ECONOMY):
		return null
	return (load(ECONOMY) as Script).call("shared")


static func profile_data() -> Dictionary:
	var eco := economy()
	if eco != null and eco.get("profile") != null:
		return eco.get("profile").get("data")
	if has(PROFILE):
		return (load(PROFILE) as Script).call("shared").get("data")
	return _stub_profile


static func save_profile() -> void:
	var eco := economy()
	if eco != null and eco.get("profile") != null:
		eco.get("profile").call("save")
	elif has(PROFILE):
		(load(PROFILE) as Script).call("shared").call("save")


## {coins, embers, live}: live is false when the economy slice is missing.
static func wallet() -> Dictionary:
	var eco := economy()
	if eco == null:
		return {"coins": 0, "embers": 0, "live": false}
	return {"coins": int(eco.call("coins")), "embers": int(eco.call("embers")), "live": true}


## Every roster car: {id, name, level, route, coins, licence_embers, about, how}. Without the
## economy slice, the six stand in cars (levels as the roster names them).
static func cars() -> Array:
	var out: Array = []
	var eco := economy()
	var roster: RefCounted = eco.call("roster") if eco != null else null
	if roster == null or not bool(roster.get("ok")):
		for c: Dictionary in CARS:
			var car := c.duplicate()
			car["route"] = "starter" if int(c["coins"]) == 0 else "bought"
			car["how"] = ""
			out.append(car)
		return out
	var cat: RefCounted = eco.get("catalog")
	for id: String in roster.call("ids"):
		var rc: Dictionary = roster.call("car", id)
		var priced: Dictionary = cat.call("car", id) if cat != null else {}
		var how: Dictionary = roster.call("obtain", id)
		out.append({"id": id, "name": rc.get("name", id), "level": rc.get("level", ""),
				"route": rc.get("route", ""), "coins": int(priced.get("coins", 0)),
				"licence_embers": int(priced.get("licence_embers", 0)),
				"about": rc.get("archetype", ""), "how": how.get("text", "")})
	return out


## The cars the shop sells, in roster order: the economy's for_sale() (bought cars only).
static func for_sale() -> Array:
	var eco := economy()
	var ids: Array = []
	if eco != null:
		ids = eco.call("for_sale")
	var out: Array = []
	for car: Dictionary in cars():
		if eco != null:
			if ids.has(car["id"]):
				out.append(car)
		elif car["route"] == "bought":
			out.append(car)
	return out


## The coin store's shelf: [{id, name, coins, price_usd_cents, ...}]. Empty while the store is off.
static func store_products() -> Array:
	var eco := economy()
	if eco == null:
		return []
	return eco.call("store_products")


## {ok, reason}
static func store_grant(product_id: String) -> Dictionary:
	var eco := economy()
	if eco == null:
		return {"ok": false, "reason": "the store opens with the economy build"}
	return eco.call("store_grant", product_id)


static func owns(kind: String, id: String) -> bool:
	var eco := economy()
	if eco != null:
		return bool(eco.call("owns", kind, id))
	match kind:
		"car":
			return (_stub_profile["owned_cars"] as Array).has(id)
		"licence":
			return id == "blade"
	return false


## "" when it can be bought now, else the reason.
static func why_not(kind: String, id: String) -> String:
	var eco := economy()
	if eco == null:
		return "the shop opens with the economy build"
	return String(eco.call("why_not", kind, id))


## {ok, reason}
static func purchase(kind: String, id: String) -> Dictionary:
	var eco := economy()
	if eco == null:
		return {"ok": false, "reason": "the shop opens with the economy build"}
	return eco.call("purchase", kind, id)


## Sold cosmetics: [{id, name, kind, coins}]
static func cosmetics() -> Array:
	var eco := economy()
	if eco == null or eco.get("catalog") == null:
		return []
	var prices: Dictionary = eco.get("catalog").get("prices")
	var out: Array = []
	var all: Dictionary = prices.get("cosmetics", {})
	for id: String in all:
		var c: Dictionary = all[id]
		if bool(c.get("sold", true)):
			out.append({"id": id, "name": c.get("name", id), "kind": c.get("kind", ""), "coins": int(c.get("coins", 0))})
	return out


static func selected_car() -> String:
	var data := profile_data()
	return String(data.get("last", {}).get("car", "blade"))


## Makes a car the one the next race drives. A car the player does not own is refused and the
## current car stays (the admin panel gives a car through the economy, so it is owned by then).
static func select_car(id: String) -> bool:
	if not owns("car", id):
		return false
	var data := profile_data()
	if not data.has("last"):
		data["last"] = {}
	data["last"]["car"] = id
	save_profile()
	return true


static func career_live() -> bool:
	return has(CAREER) and (has(ECONOMY) or has(PROFILE))


static func district_stars(d: int) -> int:
	if career_live():
		return int((load(CAREER) as Script).call("district_stars", profile_data(), d))
	return 0


static func district_unlocked(d: int) -> bool:
	if career_live():
		return bool((load(CAREER) as Script).call("district_unlocked", profile_data(), d))
	return d == 1


static func event_stars(d: int, index: int) -> int:
	if career_live():
		var script := load(CAREER) as Script
		return int(script.call("stars", profile_data(), String(script.call("event_id", d, index))))
	return 0


static func event_id(d: int, index: int) -> String:
	return "d%de%d" % [d, index]


## Track ids that can be raced: the grey track and every tracks/<id>/track.json.
static func tracks() -> Array:
	var out: Array = ["grey"]
	if not DirAccess.dir_exists_absolute(TRACKS_DIR):
		return out
	for dir in DirAccess.get_directories_at(TRACKS_DIR):
		# A place still built from grey boxes ("unfinished": true in its track.json) is never offered.
		if PlaceReady.in_dir(TRACKS_DIR + "/" + dir):
			out.append(dir)
	return out


static func track_name(id: String) -> String:
	return TRACK_NAMES.get(id, id.capitalize())


static func admin_loader() -> Script:
	return load(ADMIN_LOADER) as Script if has(ADMIN_LOADER) else null


static func remember(choices: Dictionary) -> void:
	var data := profile_data()
	if not data.has("last"):
		data["last"] = {}
	for k: String in choices:
		data["last"][k] = choices[k]


static func last(key: String, fallback: Variant) -> Variant:
	var data := profile_data()
	var v: Variant = data.get("last", {}).get(key, fallback)
	return v if v != null and str(v) != "" else fallback
