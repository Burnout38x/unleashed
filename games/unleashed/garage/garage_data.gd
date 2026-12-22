extends RefCounted
## What the garage shows and changes, apart from how it looks (no scene nodes,
## so garage_test.gd drives it headless). No class_name:
##   const GarageData := preload("res://games/unleashed/garage/garage_data.gd")
##
## Everything is read at run time (the roster and the look map can change
## between builds): never keep a model id.
##
## Profile keys it uses (progress/profile.gd, format 3):
##   upgrades[<car>][<part>]       upgrade stage 1..5 (DESIGN.md 4D), bought through the economy
##   last.car                      the car the next race drives (Data.select_car)
##   cosmetics                     owned cosmetic ids (the economy adds a paint on purchase)
##   equipped[<car>].paint         the paint cosmetic id worn by that car ("" or missing: stock)
## A race reads the worn paint with GarageData.paint_colour_for(profile_data, car_id).

const Data := preload("res://games/unleashed/ui/menus/game_data.gd")
const CarLook := preload("res://games/unleashed/cars/car_look.gd")
const RenderProfile := preload("res://games/unleashed/render/render_profile.gd")
const Settings := preload("res://games/unleashed/settings/settings.gd")
const Schema := preload("res://games/unleashed/settings/schema.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const Rating := preload("res://games/unleashed/rating/rating.gd")

const ROSTER := "res://games/unleashed/roster/cars.json"
const LEVELS := "res://games/unleashed/roster/levels.json"
const LOOK_MAP := "res://games/unleashed/cars/look_map.json"
const BADGES := "res://games/unleashed/cars/badges.json"
const PAINTS := "res://games/unleashed/garage/paints.json"
const STOCK := ""

## The four bars: key in the roster's stats, name shown, unit, whether more is
## better (all four are), and the decimals shown.
const STATS := [
	{"key": "top_kmh", "name": "Top speed", "unit": " km/h", "dec": 0},
	{"key": "launch", "name": "Launch", "unit": "", "dec": 1},
	{"key": "grip", "name": "Grip", "unit": "", "dec": 2},
	{"key": "brake", "name": "Braking", "unit": "", "dec": 1},
]


static func _json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


# --- Cars -----------------------------------------------------------------------

## Every roster car in the roster's order: the roster row plus {owned, how, price}.
## Owned cars first, then the rest, each group in roster order.
static func cars() -> Array:
	var rows: Array = _json(ROSTER).get("cars", [])
	var priced := {}
	for c: Dictionary in Data.cars():
		priced[c["id"]] = c
	var mine: Array = []
	var rest: Array = []
	for row: Dictionary in rows:
		var id := str(row["id"])
		var extra: Dictionary = priced.get(id, {})
		var car := row.duplicate(true)
		car["owned"] = owns(id)
		car["how"] = str(extra.get("how", ""))
		car["coins"] = int(extra.get("coins", 0))
		car["licence_embers"] = int(extra.get("licence_embers", 0))
		(mine if car["owned"] else rest).append(car)
	return mine + rest


static func car(id: String) -> Dictionary:
	for c: Dictionary in cars():
		if c["id"] == id:
			return c
	return {}


static func owns(id: String) -> bool:
	return Data.owns("car", id)


## Short words for where a car stands: Driving, Owned, In the shop, Locked.
static func state_of(c: Dictionary) -> String:
	if c["id"] == Data.selected_car() and c["owned"]:
		return "Driving"
	if c["owned"]:
		return "Owned"
	return "In the shop" if str(c.get("route", "")) == "bought" else "Locked"


## Why a car is not yours yet, in a sentence ("" when it is).
static func lock_text(c: Dictionary) -> String:
	if c["owned"]:
		return ""
	if str(c.get("route", "")) == "bought":
		return "In the shop for %s coins and %s Embers." % [commas(int(c["coins"])), commas(int(c["licence_embers"]))]
	var how := str(c.get("how", ""))
	return (how if how.ends_with(".") else how + ".") if not how.is_empty() else "Earned in play. It cannot be bought."


## Makes an owned car the one a race drives. A car you do not own is refused.
static func drive(id: String) -> bool:
	if not owns(id) or car(id).is_empty():
		return false
	Data.select_car(id)
	return true


# --- Look -------------------------------------------------------------------------

## The graphics tier the settings ask for ("low" .. "ultra").
static func tier() -> String:
	var t := str(Settings.get_value("gfx_preset"))
	if RenderProfile.TIERS.has(t):
		return t
	return RenderProfile.tier_for_device(str(Schema.device_class()))


## The look id a roster car is drawn with at a tier (the same rule as
## scripts/car.gd drawn_look: its generated look from the look map when that
## tier uses it and its files are there, else the roster id itself).
static func look_id(roster_id: String, at_tier: String = "high") -> String:
	var map := _json(LOOK_MAP)
	var row: Dictionary = (map.get("looks", {}) as Dictionary).get(roster_id, {})
	if row.is_empty():
		return roster_id
	var gen := str(row.get("look", ""))
	if gen.is_empty() or not (at_tier in (row.get("tiers", []) as Array)):
		return roster_id
	if not FileAccess.file_exists(CarLook.LOOK_DIR + gen + ".json"):
		return roster_id
	for p: Variant in CarLook.look_data(gen).get("lods", []):
		if not ResourceLoader.exists(str(p)):
			return roster_id
	return gen


## The garage model of a roster car at a tier (a Node3D in car space, nose to -Z).
static func make_look(roster_id: String, role: String, at_tier: String) -> Node3D:
	return CarLook.make(look_id(roster_id, at_tier), role, at_tier)


static func request_look(roster_id: String, at_tier: String) -> void:
	CarLook.request(look_id(roster_id, at_tier), "garage", at_tier)


## The stock paint of a roster car.
static func stock_colour(roster_id: String, at_tier: String = "high") -> Color:
	return Color(str(CarLook.look_data(look_id(roster_id, at_tier)).get("default_paint", "#1c3f7a")))


## The colour a level lights the showroom with (a tint for Odyssey, which shifts).
static func level_colour(level: String, clock: float = 0.0) -> Color:
	if level == "odyssey":
		var u := fposmod(clock / 6.0, 1.0)
		var ring := [T.WHITE, T.EMBER, T.WHITE, T.TEAL]
		var f := u * 4.0
		var i := int(f)
		return (ring[i % 4] as Color).lerp(ring[(i + 1) % 4], f - float(i))
	return T.level_colour(level)


# --- Stats ------------------------------------------------------------------------

## One row per bar: {key, name, text, value, ratio, lo, hi} with ratio the value
## inside the whole roster's range (0..1) and lo, hi the car's level band inside
## the same range (hover cars: the grip and braking bands scaled as levels.json says).
static func stat_rows(c: Dictionary) -> Array:
	var levels := _json(LEVELS)
	var bands: Dictionary = (levels.get("levels", {}) as Dictionary).get(str(c.get("level", "common")), {})
	var hover := str(c.get("drive_type", "wheels")) == "hover"
	var out: Array = []
	for s: Dictionary in STATS:
		var key := str(s["key"])
		var lo_all := INF
		var hi_all := -INF
		for l: Dictionary in (levels.get("levels", {}) as Dictionary).values():
			var b: Array = l.get(key, [0, 1])
			lo_all = minf(lo_all, float(b[0]))
			hi_all = maxf(hi_all, float(b[1]))
			# Hover cars' grip and braking bands sit lower: the bars cover them too.
			var hs := float(levels.get("hover_grip_scale", 1.0)) if key == "grip" else float(levels.get("hover_brake_scale", 1.0)) if key == "brake" else 1.0
			lo_all = minf(lo_all, float(b[0]) * hs)
		var band: Array = bands.get(key, [lo_all, hi_all])
		var scale := 1.0
		if hover and key == "grip":
			scale = float(levels.get("hover_grip_scale", 1.0))
		elif hover and key == "brake":
			scale = float(levels.get("hover_brake_scale", 1.0))
		var span := maxf(hi_all - lo_all, 0.0001)
		var value := float(c.get("stats", {}).get(key, lo_all))
		var dec := int(s["dec"])
		out.append({"key": key, "name": str(s["name"]), "value": value, "ratio": clampf((value - lo_all) / span, 0.0, 1.0),
				"lo": clampf((float(band[0]) * scale - lo_all) / span, 0.0, 1.0),
				"hi": clampf((float(band[1]) * scale - lo_all) / span, 0.0, 1.0),
				"text": ("%." + str(dec) + "f%s") % [value, str(s["unit"])]})
	return out


## "Wheels" or "Hover".
static func type_name(c: Dictionary) -> String:
	return "Hover" if str(c.get("drive_type", "wheels")) == "hover" else "Wheels"


## The skill names of a car, in sentence case ("phase_step" becomes "Phase step").
static func skill_names(c: Dictionary) -> Array:
	var out: Array = []
	for s: Variant in c.get("skills", []):
		var id := str(s["id"]) if s is Dictionary else str(s)
		out.append(id.replace("_", " ").capitalize())
	return out


## {maker id, name, emblem cell, uv rect} for a car's maker badge ({} when it has none).
static func maker_of(roster_id: String) -> Dictionary:
	var b := _json(BADGES)
	var row: Dictionary = (b.get("cars", {}) as Dictionary).get(roster_id, {})
	if row.is_empty():
		return {}
	var cell: Dictionary = (b.get("cells", {}) as Dictionary).get(str(row.get("emblem", "")), {})
	var name := str(row.get("maker", "")).capitalize()
	for m: Dictionary in b.get("makers", []):
		if m["id"] == row.get("maker", ""):
			name = str(m.get("name", name)).capitalize()
	var uv: Array = cell.get("uv", [0, 0, 1, 1])
	return {"id": str(row.get("maker", "")), "name": name, "cell": str(row.get("emblem", "")),
			"uv": Vector4(float(uv[0]), float(uv[1]), float(uv[2]), float(uv[3])), "atlas": str((b.get("atlas", {}) as Dictionary).get("path", ""))}


# --- Paints -----------------------------------------------------------------------

static func equipped(roster_id: String) -> String:
	var eq: Variant = Data.profile_data().get("equipped", {})
	if not (eq is Dictionary):
		return STOCK
	var row: Variant = (eq as Dictionary).get(roster_id, {})
	return str((row as Dictionary).get("paint", STOCK)) if row is Dictionary else STOCK


## Wears a paint on a car and saves it. A paint you do not own is refused (stock always works).
static func equip(roster_id: String, paint_id: String) -> bool:
	if paint_id != STOCK and not Data.owns("cosmetic", paint_id):
		return false
	var data := Data.profile_data()
	if not (data.get("equipped") is Dictionary):
		data["equipped"] = {}
	var eq: Dictionary = data["equipped"]
	var row: Dictionary = eq.get(roster_id, {}) if eq.get(roster_id) is Dictionary else {}
	if paint_id == STOCK:
		row.erase("paint")
	else:
		row["paint"] = paint_id
	if row.is_empty():
		eq.erase(roster_id)
	else:
		eq[roster_id] = row
	Data.save_profile()
	return true


## The colour of a paint cosmetic id ("" when the garage has none for it).
static func colour_of(paint_id: String) -> Color:
	var p := _json(PAINTS)
	var sold: Dictionary = p.get("sold", {})
	if sold.has(paint_id):
		return Color(str(sold[paint_id]))
	var earned: Dictionary = p.get("earned", {})
	if earned.has(paint_id):
		return Color(str(earned[paint_id]))
	if paint_id.begins_with("mastery_"):
		var lvl := int(paint_id.get_slice("_", paint_id.count("_"))) - 1
		var ring: Array = p.get("mastery", [])
		if lvl >= 0 and lvl < ring.size():
			return Color(str(ring[lvl]))
	if paint_id.begins_with("odyssey_paint_"):
		return Color(str(p.get("odyssey", "#d7dcf5")))
	return Color(0, 0, 0, 0)


## What a race needs: the colour the car wears in this profile (data = the profile
## dictionary), or the stock colour when it wears none. alpha 0 means stock.
static func paint_colour_for(data: Dictionary, roster_id: String) -> Color:
	var eq: Variant = data.get("equipped", {})
	if eq is Dictionary and (eq as Dictionary).get(roster_id) is Dictionary:
		var id := str(((eq as Dictionary)[roster_id] as Dictionary).get("paint", ""))
		if not id.is_empty() and (data.get("cosmetics", []) as Array).has(id):
			return colour_of(id)
	return Color(0, 0, 0, 0)


## The paints a car can wear, stock first: {id, name, colour, owned, coins, kind}.
## Sold paints always show (price on those not owned); earned paints show once
## you own them (mastery paints only on their own car).
static func paints(roster_id: String) -> Array:
	var out: Array = [{"id": STOCK, "name": "Stock", "colour": stock_colour(roster_id, tier()), "owned": true, "coins": 0, "kind": "stock"}]
	var sold: Array = []
	var earned: Array = []
	var eco := Data.economy()
	var catalog: RefCounted = eco.get("catalog") if eco != null else null
	var ids: Array = []
	for c: Dictionary in Data.cosmetics():
		if str(c["kind"]) == "paint":
			ids.append(str(c["id"]))
			var col := colour_of(str(c["id"]))
			if col.a > 0.0:
				sold.append({"id": c["id"], "name": c["name"], "colour": col, "owned": Data.owns("cosmetic", str(c["id"])), "coins": int(c["coins"]), "kind": "sold"})
	sold.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["coins"] < b["coins"])
	for id: String in (Data.profile_data().get("cosmetics", []) as Array):
		if ids.has(id) or catalog == null:
			continue
		var info: Dictionary = catalog.call("cosmetic", id)
		if str(info.get("kind", "")) != "paint":
			continue
		if id.begins_with("mastery_") and not id.begins_with("mastery_%s_" % roster_id):
			continue
		if id.begins_with("odyssey_paint_") and id != "odyssey_paint_" + roster_id:
			continue
		var col2 := colour_of(id)
		if col2.a > 0.0:
			earned.append({"id": id, "name": str(info.get("name", id)), "colour": col2, "owned": true, "coins": 0, "kind": "earned"})
	return out + sold + earned


## Buys a sold paint with coins through the economy (once: a second try says "already yours").
static func buy_paint(paint_id: String) -> Dictionary:
	return Data.purchase("cosmetic", paint_id)


# --- Rating and upgrades (DESIGN.md 4D) -----------------------------------------------

## {engine, tyres, brakes, body}: the stages the player has bought for a car (0 without the economy).
static func stages(id: String) -> Dictionary:
	var eco := Data.economy()
	if eco != null and eco.has_method("upgrade_stages"):
		return eco.call("upgrade_stages", id)
	return Rating.clean({})


## The car's rating with its upgrades, 100 to 999.
static func rating(id: String) -> int:
	return Rating.rating(id, stages(id))


## What the car would rate fully upgraded.
static func rating_full(id: String) -> int:
	return Rating.rating(id, Rating.full_stages())


static func fully_upgraded(id: String) -> bool:
	return Rating.is_full(stages(id))


## One row per part for the Upgrades tab: {part, name, effect, stage, max, done, coins, embers, before, after,
## why, can} where before and after are the car's rating now and with the next stage, why is "" when the
## next stage can be bought now (else the reason in plain words) and can says so.
static func upgrade_rows(id: String) -> Array:
	var cfg := Rating.config()
	var now := stages(id)
	var out: Array = []
	var eco := Data.economy()
	for part: String in Rating.PARTS:
		var st := int(now[part])
		var row := {"part": part, "name": str(cfg["part_names"][part]), "effect": str(cfg["part_effects"][part]),
				"stage": st, "max": Rating.MAX_STAGE, "done": st >= Rating.MAX_STAGE, "coins": 0, "embers": 0,
				"before": Rating.rating(id, now), "after": Rating.rating(id, now), "why": "", "can": false}
		if st < Rating.MAX_STAGE:
			var pv := Rating.step_preview(id, now, part)
			row["after"] = int(pv["after"])
			var uid := "%s:%s:%d" % [id, part, st + 1]
			if eco != null and eco.has_method("price"):
				var pr: Dictionary = eco.call("price", "upgrade", uid)
				row["coins"] = int(pr["coins"])
				row["embers"] = int(pr["embers"])
				row["why"] = Data.why_not("upgrade", uid)
			else:
				row["why"] = "upgrades are not ready yet"
			row["can"] = str(row["why"]).is_empty()
		out.append(row)
	return out


## Buys the next stage of a part; {ok, reason}.
static func buy_upgrade(id: String, part: String) -> Dictionary:
	var now := stages(id)
	if not now.has(part):
		return {"ok": false, "reason": "unknown part"}
	var eco := Data.economy()
	if eco != null and eco.has_method("buy_upgrade"):
		return eco.call("buy_upgrade", id, part)
	return Data.purchase("upgrade", "%s:%s:%d" % [id, part, int(now[part]) + 1])


static func commas(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return ("-" if n < 0 else "") + s + out
