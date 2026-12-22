extends Node3D
## The Service Tunnel's lamps as real lights on desktop: a warm sodium pool
## under each ceiling fitting (track.json "shortcuts" -> "lamps", Godot
## coordinates, written by art_src/tracks/saltline/shortcuts.py). The fittings
## themselves glow on every tier; phones get no lights. No collision, no shadows.

const TRACK_JSON := "res://games/unleashed/tracks/saltline/track.json"
const SODIUM := Color(1.0, 0.74, 0.45)


func _ready() -> void:
	if not FileAccess.file_exists(TRACK_JSON):
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(TRACK_JSON))
	if not data is Dictionary:
		return
	for sc: Dictionary in (data as Dictionary).get("shortcuts", []):
		for row: Array in sc.get("lamps", []):
			var light := OmniLight3D.new()
			light.light_color = SODIUM
			light.light_energy = 1.6
			light.omni_range = 8.5
			light.omni_attenuation = 1.4
			light.shadow_enabled = false
			light.light_specular = 0.35
			light.position = Vector3(float(row[0]), float(row[1]), float(row[2]))
			add_child(light)
