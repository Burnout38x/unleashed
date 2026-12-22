extends RefCounted
## A ghost recording: one lap of one car at 10 Hz, 12 bytes a sample, quantised
## (DESIGN.md section 10: under 16 KB a slot). Pure data, no nodes.
##
## sample (12 bytes, little endian): x, y, z as int16 in 0.25 m, 0.05 m, 0.25 m
## (the car's GROUND point: the road under it), yaw as uint16 of a turn, pitch and
## roll as int16 of pi. Worst quantisation error: 0.125 m sideways, 0.025 m up, 0.0001 turn.
##
## recording: {format, key, car, lap_time, hz, count, samples (PackedByteArray)}
## file bytes: u32 raw size, then zstd of [u32 header length][header JSON][samples].

const FORMAT := 1
const HZ := 10
const BYTES := 12
const XZ_UNIT := 0.25
const Y_UNIT := 0.05
const MAX_BYTES := 16 * 1024
const MAGIC_LIMIT := 20 * 1024


static func make(key: String, car: String, lap_time: float, samples: PackedByteArray) -> Dictionary:
	return {"format": FORMAT, "key": key, "car": car, "lap_time": lap_time, "hz": HZ, "count": samples.size() / BYTES, "samples": samples}


## Appends one sample: ground is the world point under the car, basis its orientation.
static func append(buf: PackedByteArray, ground: Vector3, basis: Basis) -> void:
	var e := basis.orthonormalized().get_euler(EULER_ORDER_YXZ)
	var at := buf.size()
	buf.resize(at + BYTES)
	buf.encode_s16(at, clampi(roundi(ground.x / XZ_UNIT), -32768, 32767))
	buf.encode_s16(at + 2, clampi(roundi(ground.y / Y_UNIT), -32768, 32767))
	buf.encode_s16(at + 4, clampi(roundi(ground.z / XZ_UNIT), -32768, 32767))
	buf.encode_u16(at + 6, posmod(roundi(e.y / TAU * 65536.0), 65536))
	buf.encode_s16(at + 8, clampi(roundi(e.x / PI * 32768.0), -32768, 32767))
	buf.encode_s16(at + 10, clampi(roundi(e.z / PI * 32768.0), -32768, 32767))


static func sample(samples: PackedByteArray, i: int) -> Dictionary:
	var at := i * BYTES
	var yaw := float(samples.decode_u16(at + 6)) / 65536.0 * TAU
	return {"pos": Vector3(samples.decode_s16(at) * XZ_UNIT, samples.decode_s16(at + 2) * Y_UNIT, samples.decode_s16(at + 4) * XZ_UNIT),
			"yaw": yaw, "pitch": float(samples.decode_s16(at + 8)) / 32768.0 * PI, "roll": float(samples.decode_s16(at + 10)) / 32768.0 * PI}


## The pose t seconds into the lap (held at the last sample past the end): {pos, basis, done}.
static func pose_at(rec: Dictionary, t: float) -> Dictionary:
	var samples: PackedByteArray = rec["samples"]
	var n := int(rec["count"])
	if n == 0:
		return {"pos": Vector3.ZERO, "basis": Basis.IDENTITY, "done": true}
	var f := clampf(t, 0.0, float(n - 1) / HZ) * HZ
	var i := mini(int(f), n - 1)
	var j := mini(i + 1, n - 1)
	var k := f - float(i)
	var a := sample(samples, i)
	var b := sample(samples, j)
	var yaw := lerp_angle(float(a["yaw"]), float(b["yaw"]), k)
	var basis := Basis.from_euler(Vector3(lerpf(a["pitch"], b["pitch"], k), yaw, lerpf(a["roll"], b["roll"], k)), EULER_ORDER_YXZ)
	return {"pos": (a["pos"] as Vector3).lerp(b["pos"], k), "basis": basis, "done": t >= float(n - 1) / HZ}


static func duration(rec: Dictionary) -> float:
	return float(maxi(int(rec["count"]) - 1, 0)) / HZ


static func to_bytes(rec: Dictionary) -> PackedByteArray:
	var head := JSON.stringify({"format": rec["format"], "key": rec["key"], "car": rec["car"], "lap_time": rec["lap_time"], "hz": rec["hz"], "count": rec["count"]}).to_utf8_buffer()
	var raw := PackedByteArray()
	raw.resize(4)
	raw.encode_u32(0, head.size())
	raw.append_array(head)
	raw.append_array(rec["samples"])
	var packed := raw.compress(FileAccess.COMPRESSION_ZSTD)
	var out := PackedByteArray()
	out.resize(4)
	out.encode_u32(0, raw.size())
	out.append_array(packed)
	return out


## {} when the bytes are damaged or of another format.
static func from_bytes(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 8:
		return {}
	var raw_size := bytes.decode_u32(0)
	if raw_size < 4 or raw_size > 1024 * 1024:
		return {}
	var raw := bytes.slice(4).decompress(raw_size, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != raw_size:
		return {}
	var hl := raw.decode_u32(0)
	if hl + 4 > raw.size():
		return {}
	var parsed: Variant = JSON.parse_string(raw.slice(4, 4 + hl).get_string_from_utf8())
	if not (parsed is Dictionary) or int((parsed as Dictionary).get("format", 0)) != FORMAT:
		return {}
	var samples := raw.slice(4 + hl)
	var h: Dictionary = parsed
	if samples.size() != int(h.get("count", -1)) * BYTES:
		return {}
	return make(str(h["key"]), str(h["car"]), float(h["lap_time"]), samples)
