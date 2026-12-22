extends RefCounted
## What a hit does to a car (S7, DESIGN.md section 8), as plain numbers: no
## nodes, no randomness, so a known impact always gives known damage.
##
## Input: the hit point and push direction in car space (nose -Z, ground y 0),
## the strength (m/s of velocity change, the contact bus value), the car's
## panel boxes (damage/mesh_split.gd region boxes, in car space) and pod or
## wheel cover centres.
## Stages: 1 scuffs and chips (from SCUFF_FROM), 2 dents and cracked glass
## (from DENT_FROM), 3 a part came off (a panel's health ran out).
## Each panel starts at 1.0 health; a hit takes (strength - DENT_FROM) / PANEL_TOUGHNESS
## times its nearness (1 at the panel, 0 at PANEL_REACH metres away).

const SCUFF_FROM := 2.5
const DENT_FROM := 4.0
## a hit this strong cracks the glass it lands near
const CRACK_FROM := 11.0
const PANEL_TOUGHNESS := 14.0
const PANEL_REACH := 0.55
## pods and wheel covers come off only from this strength, within POD_REACH
const POD_FROM := 12.0
const POD_REACH := 0.95
const MAX_DENTS := 6
const DEPTH_MAX := 0.16
## a dent starts at DEPTH_START (it must read at racing distance) and deepens per m/s
const DEPTH_START := 0.03
const DEPTH_PER_MS := 0.006
const RADIUS_MIN := 0.28
const RADIUS_PER_MS := 0.016
const RADIUS_MAX := 0.75
## Mild pull to one side (rad/s of yaw per m/s of speed at full damage on one side).
const PULL_MAX := 0.012
## "Realistic damage": at most this share of top speed lost.
const REALISTIC_MAX_LOSS := 0.10

var dents: Array = []          # [{point, dir, radius, depth}] car space
var health := {}               # panel -> 0..1
var gone: Array = []           # panels and pods that came off, in order
var stage := 0
var crack := {}                # {point, radius, amount} or empty
var hits := 0
var total := 0.0               # sum of dent depths (m)
var side_damage := 0.0         # + right side, - left side (front half counts double)


func reset() -> void:
	dents = []
	health = {}
	gone = []
	stage = 0
	crack = {}
	hits = 0
	total = 0.0
	side_damage = 0.0


## Applies one hit. panels: {name: AABB car space}; pods: {name: Vector3 car space};
## glass: [AABB car space]. Returns what changed:
## {"stage", "scuff", "dent" (Dictionary or empty), "crack" (bool), "parts" (Array of names), "nose" (bool)}
func hit(point: Vector3, dir: Vector3, strength: float, panels: Dictionary, pods: Dictionary = {}, glass: Array = [], transfer: Color = Color(0, 0, 0, 0)) -> Dictionary:
	var out := {"stage": stage, "scuff": false, "dent": {}, "crack": false, "parts": [], "nose": false}
	if strength < SCUFF_FROM:
		return out
	hits += 1
	var d := dir.normalized() if dir.length() > 0.001 else Vector3(0, 0, 1)
	out["scuff"] = true
	out["nose"] = point.z < -1.4 and absf(point.x) < 0.8
	stage = maxi(stage, 1)
	# every hit marks the paint (a dent of depth 0 is a scuff); dents from DENT_FROM
	var depth := 0.0
	if strength >= DENT_FROM:
		depth = minf(DEPTH_MAX, DEPTH_START + (strength - DENT_FROM) * DEPTH_PER_MS)
	var radius := clampf(RADIUS_MIN + strength * RADIUS_PER_MS, RADIUS_MIN, RADIUS_MAX)
	out["dent"] = _add_dent(point, d, radius, depth)
	# paint transfer: the strongest colour left there wins
	if transfer.a > float((out["dent"] as Dictionary).get("transfer", Color(0, 0, 0, 0)).a):
		(out["dent"] as Dictionary)["transfer"] = transfer
	if depth > 0.0:
		stage = maxi(stage, 2)
		total += depth
		var w := 2.0 if point.z < 0.0 else 1.0
		side_damage += signf(point.x) * depth * w
	# glass
	if strength >= CRACK_FROM:
		for g: Variant in glass:
			var box := g as AABB
			if box.grow(0.45).has_point(point) or _dist_to_box(point, box) < 0.6:
				var amount := clampf((strength - CRACK_FROM) / 12.0 + 0.45, 0.0, 1.0)
				var cp := _closest_on_box(point, box)
				if crack.is_empty() or amount > float(crack.get("amount", 0.0)):
					crack = {"point": cp, "radius": clampf(0.35 + strength * 0.025, 0.4, 1.1), "amount": amount}
				out["crack"] = true
				stage = maxi(stage, 2)
				break
	# panels
	if strength > DENT_FROM:
		var names: Array = panels.keys()
		names.sort()
		for n: String in names:
			if n in gone:
				continue
			var dist := _dist_to_box(point, panels[n] as AABB)
			if dist > PANEL_REACH:
				continue
			var near := 1.0 - dist / PANEL_REACH
			var h := float(health.get(n, 1.0)) - (strength - DENT_FROM) / PANEL_TOUGHNESS * near
			health[n] = h
			if h <= 0.0:
				gone.append(n)
				(out["parts"] as Array).append(n)
	if strength >= POD_FROM:
		var pnames: Array = pods.keys()
		pnames.sort()
		for n: String in pnames:
			if n in gone:
				continue
			if (pods[n] as Vector3).distance_to(point) <= POD_REACH:
				gone.append(n)
				(out["parts"] as Array).append(n)
	if not gone.is_empty():
		stage = 3
	out["stage"] = stage
	return out


func _add_dent(point: Vector3, dir: Vector3, radius: float, depth: float) -> Dictionary:
	# a hit on an existing dent deepens it
	for e: Dictionary in dents:
		if (e["point"] as Vector3).distance_to(point) < float(e["radius"]) * 0.6:
			e["depth"] = minf(DEPTH_MAX, float(e["depth"]) + depth * 0.7)
			e["radius"] = minf(RADIUS_MAX, maxf(float(e["radius"]), radius))
			return e
	var dent := {"point": point, "dir": dir, "radius": radius, "depth": depth}
	if dents.size() < MAX_DENTS:
		dents.append(dent)
		return dent
	# full: replace the shallowest
	var low := 0
	for i in dents.size():
		if float(dents[i]["depth"]) < float(dents[low]["depth"]):
			low = i
	if float(dents[low]["depth"]) <= depth:
		dents[low] = dent
	return dent


## Steering pull for the handling (rad/s of yaw per m/s): mild, toward the damaged side.
func pull() -> float:
	return clampf(side_damage / 0.3, -1.0, 1.0) * PULL_MAX


## Top speed factor: 1.0 unless realistic damage is on.
func top_speed_factor(realistic: bool) -> float:
	if not realistic:
		return 1.0
	return 1.0 - minf(REALISTIC_MAX_LOSS, total * 0.25 + gone.size() * 0.02)


static func _dist_to_box(p: Vector3, b: AABB) -> float:
	return p.distance_to(_closest_on_box(p, b))


static func _closest_on_box(p: Vector3, b: AABB) -> Vector3:
	var e := b.end
	return Vector3(clampf(p.x, b.position.x, e.x), clampf(p.y, b.position.y, e.y), clampf(p.z, b.position.z, e.z))
