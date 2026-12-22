extends RefCounted
## Career rules on top of the profile (DESIGN.md section 6): 5 districts of 6 events,
## up to 3 stars each; a district opens at 10 stars from the one before.
## Pure functions over a profile Dictionary (profile.data); no saving here.
##
##   Career.event_id(district, index)        "d2e5"  (district 1..5, index 1..6)
##   Career.stars(data, event_id) -> int     stars held
##   Career.district_stars(data, d) -> int
##   Career.district_unlocked(data, d) -> bool   (admin override in flags.district_override)
##   Career.total_stars(data) -> int
##   Career.set_stars(data, event_id, n)     raises only (use Economy.earn_stars for payouts)

const DISTRICTS := 5
const EVENTS_PER_DISTRICT := 6
const MAX_STARS := 3
const STARS_TO_OPEN := 10


static func event_id(district: int, index: int) -> String:
	return "d%de%d" % [district, index]


static func valid_event(id: String) -> bool:
	for d in range(1, DISTRICTS + 1):
		for i in range(1, EVENTS_PER_DISTRICT + 1):
			if event_id(d, i) == id:
				return true
	return false


static func district_of(id: String) -> int:
	return int(id.substr(1, 1)) if id.length() >= 2 else 0


static func stars(data: Dictionary, id: String) -> int:
	return int((data["career"]["stars"] as Dictionary).get(id, 0))


static func set_stars(data: Dictionary, id: String, n: int) -> int:
	var cur := stars(data, id)
	var now := clampi(n, 0, MAX_STARS)
	if now > cur:
		data["career"]["stars"][id] = now
	return maxi(now - cur, 0)


static func district_stars(data: Dictionary, district: int) -> int:
	var total := 0
	for i in range(1, EVENTS_PER_DISTRICT + 1):
		total += stars(data, event_id(district, i))
	return total


static func total_stars(data: Dictionary) -> int:
	var total := 0
	for d in range(1, DISTRICTS + 1):
		total += district_stars(data, d)
	return total


static func district_unlocked(data: Dictionary, district: int) -> bool:
	if district < 1 or district > DISTRICTS:
		return false
	if district == 1:
		return true
	if int(data["flags"].get("district_override", 0)) >= district:
		return true
	return district_stars(data, district - 1) >= STARS_TO_OPEN \
			and district_unlocked(data, district - 1)
