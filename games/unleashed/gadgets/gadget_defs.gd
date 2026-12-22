extends RefCounted
## Gadget definitions (DESIGN.md section 5), read from gadgets.json next to this
## file, and the odds: which gadgets a place may be given, as a share of the grid.
##
## Place share is (place - 1) / (grid - 1): the leader is 0, last is 1, and a
## grid of one is 0. The design's "Grid share" column is read as the band of
## shares that may be given a gadget: "front 40%" is share 0 to 0.40, "middle
## 35 to 75%" is 0.35 to 0.75, "back 50%" is 0.50 to 1. Among the gadgets a
## place may be given every one is equally likely (weight 1, est.), so leaders
## get defence, the middle gets attack and the back gets catch up, and no
## gadget needs a second table.
##
##   const Defs := preload("res://games/unleashed/gadgets/gadget_defs.gd")
##   var d := Defs.shared()
##   d.eligible(Defs.share(3, 12))        -> ["cold_patch", "magnet_mine", "decoy"]
##   d.roll(3, 12, rng)                   -> one id
##
## Pure data and maths: no nodes, no autoloads.

const Data := preload("res://games/unleashed/core/data.gd")
const PATH := "res://games/unleashed/gadgets/gadgets.json"
## The design's table order.
const ORDER := ["cold_patch", "magnet_mine", "static_net", "pulse_ram", "tow_line", "decoy", "spare_cell"]
const EPS := 0.0001

static var _shared: RefCounted = null

var ok := false
var error := ""
var doc: Dictionary = {}


static func shared() -> RefCounted:
	if _shared == null:
		_shared = new()
		_shared.load_file(PATH)
	return _shared


func load_file(path: String) -> void:
	var r := Data.load_json(path)
	if r.has("ok") and not bool(r["ok"]):
		error = str(r.get("error", "gadgets.json did not load"))
		return
	doc = r.get("data", r)
	error = _validate()
	ok = error.is_empty()


func _validate() -> String:
	var kinds: Dictionary = doc.get("kinds", {})
	for id: String in ORDER:
		if not kinds.has(id):
			return "gadgets.json lacks " + id
		var k: Dictionary = kinds[id]
		for key: String in ["name", "odds_from", "odds_to"]:
			if not k.has(key):
				return "%s lacks %s" % [id, key]
	for share_step in 21:
		if eligible(share_step / 20.0).is_empty():
			return "no gadget for place share %.2f" % (share_step / 20.0)
	return ""


func has(id: String) -> bool:
	return (doc.get("kinds", {}) as Dictionary).has(id)


func raw(id: String) -> Dictionary:
	return (doc.get("kinds", {}) as Dictionary).get(id, {})


func name_of(id: String) -> String:
	return str(raw(id).get("name", id))


func num(id: String, key: String, fallback: float = 0.0) -> float:
	return float(raw(id).get(key, fallback))


func gates() -> Dictionary:
	return doc.get("gates", {})


## Computer driver numbers for a difficulty ("rookie", "pro", "legend").
func ai(difficulty: String) -> Dictionary:
	var all: Dictionary = doc.get("ai", {})
	return all.get(difficulty, all.get("pro", {}))


# --- Odds --------------------------------------------------------------------

## Place as a share of the grid: 0 the leader, 1 last.
static func share(place: int, grid: int) -> float:
	if grid <= 1:
		return 0.0
	return clampf(float(place - 1) / float(grid - 1), 0.0, 1.0)


## Gadgets a place share may be given, in table order.
func eligible(place_share: float) -> Array:
	var out: Array = []
	for id: String in ORDER:
		var k := raw(id)
		if place_share >= float(k.get("odds_from", 0.0)) - EPS and place_share <= float(k.get("odds_to", 1.0)) + EPS:
			out.append(id)
	return out


## Chance of each eligible gadget at a place share (they sum to 1).
func odds(place_share: float) -> Dictionary:
	var el := eligible(place_share)
	var out := {}
	var total := 0.0
	for id: String in el:
		total += float(raw(id).get("weight", 1.0))
	for id: String in el:
		out[id] = float(raw(id).get("weight", 1.0)) / maxf(total, EPS)
	return out


## One gadget for a place, from the race's own seeded generator (never a global one).
func roll(place: int, grid: int, rng: RandomNumberGenerator) -> String:
	var o := odds(share(place, grid))
	var x := rng.randf()
	var acc := 0.0
	var last := ""
	for id: String in o:
		acc += float(o[id])
		last = id
		if x < acc:
			return id
	return last
