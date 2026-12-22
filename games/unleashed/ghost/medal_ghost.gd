extends RefCounted
## The ghost of a medal: a lap along the track's racing line at the speed profile, scaled so it
## takes exactly the medal's lap time. The medal times are the track's own (track.json "medals"),
## or the race's (race_manager.medal_times(): the reference lap times 1.00, 1.06, 1.14, 1.25),
## so the ghost is a stored target, not a recording. "unleashed" is the developer's time.

const Data := preload("res://games/unleashed/ghost/ghost_data.gd")
const ORDER := ["bronze", "silver", "gold", "unleashed"]
const NAMES := {"bronze": "Bronze", "silver": "Silver", "gold": "Gold", "unleashed": "Unleashed"}


## The medal a player is chasing: the first they do not hold. best is the best whole race time (<= 0 for none).
static func next_medal(best: float, medal_times: Dictionary) -> String:
	for m: String in ORDER:
		if medal_times.has(m) and (best <= 0.0 or best > float(medal_times[m]) + 0.0005):
			return m
	return ""


## A recording of one lap at lap_time seconds. track is a track API node.
static func build(track: Object, lap_time: float, key: String, car: String = "blade", drive_type: String = "wheels") -> Dictionary:
	var length: float = track.get("length")
	var ref: float = track.call("reference_lap_time", drive_type)
	var k := lap_time / maxf(ref, 0.001)
	var samples := PackedByteArray()
	var s := 0.0
	var t := 0.0
	var dt := 1.0 / Data.HZ
	var steps := int(ceil(lap_time * Data.HZ)) + 1
	for i in steps:
		var ground: Vector3 = track.call("race_point_at", s)
		var ahead: Vector3 = track.call("race_point_at", s + 6.0)
		var fwd := (ahead - ground)
		var basis := Basis.IDENTITY
		if fwd.length() > 0.01:
			basis = Basis.looking_at(fwd.normalized(), Vector3.UP)
		Data.append(samples, ground, basis)
		# advance dt of ghost time: model time runs k times slower than the profile
		var left := dt
		while left > 0.0:
			var v := maxf(float(track.call("speed_at", s, drive_type)), 1.0) / k
			var step := minf(v * left, 2.0)
			s += step
			left -= step / v
	return Data.make(key, car, lap_time, samples)
