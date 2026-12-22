extends Node
## Keeps Lowtide's own exposure and street light in force in a race.
## RenderProfile.apply multiplies the tier's exposure by profile
## "place_exposure", but a race re-applies the player's graphics settings
## (settings/graphics_apply.gd) with a fresh profile, which drops the place's
## factor; and a race never calls place.gd set_light, so the street light and
## the reflection keys from place.json are not set. This node (a child of the
## lighting, so it lives as long as the light) multiplies the place factor
## back in whenever the exposure is reset, and applies the night light to the
## place once if nothing else has.

const LIGHTING := "res://games/unleashed/tracks/lowtide/lighting/lowtide_lighting.gd"

var env: Environment
var place_exposure := 1.0
var which := "night"
var _last := -1.0
var _placed := false
## On the phone renderer the ambient is calibrated by the phone tiers
## (render/tiers/medium.json light.ambient_scale and ambient_tint); High and
## Ultra assume Forward+ and leave it uncalibrated, so a phone at High drew
## Lowtide's road darker than at Low or Medium. Here the phone calibration is
## kept in force on that renderer whatever the tier. (Shared fix: the same
## two keys for the phone renderer in render/render_profile.gd.)
const PHONE_TIER := "res://games/unleashed/render/tiers/medium.json"
var _phone := RenderingServer.get_current_rendering_method() == "gl_compatibility"
var _scale := -1.0
var _tint := Color(1, 1, 1)


func _process(_delta: float) -> void:
	if _phone and env != null:
		_keep_phone_ambient()
		# no real-time moon shadow on the phone renderer (the phone tiers
		# never draw one): at High it put the road between the buildings in
		# shade the street light map already accounts for
		# and no aerial fog (the phone tiers keep it at 0): it greyed the far road
		if env.fog_aerial_perspective > 0.0:
			env.fog_aerial_perspective = 0.0
		var moon := get_parent().get_node_or_null("Sun") as DirectionalLight3D
		if moon != null and moon.shadow_enabled:
			moon.shadow_enabled = false
	if env != null and not is_equal_approx(env.tonemap_exposure, _last):
		# a value we did not set: the tier's own, without the place's factor
		env.tonemap_exposure *= place_exposure
		_last = env.tonemap_exposure
	if not _placed:
		_placed = true
		for n: Node in get_tree().root.find_children("*", "Node3D", true, false):
			var sc := n.get_script() as Script
			if sc != null and sc.resource_path.ends_with("tracks/lowtide/place.gd"):
				if not bool(n.get_meta("light_applied", false)):
					load(LIGHTING).call("apply_materials", n, which)
					n.set_meta("light_applied", true)


func _keep_phone_ambient() -> void:
	if _scale < 0.0:
		_scale = 1.0
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(PHONE_TIER))
		if d is Dictionary:
			var l: Dictionary = (d as Dictionary).get("light", {})
			_scale = float(l.get("ambient_scale", 1.0))
			var t: Variant = l.get("ambient_tint", null)
			if t is Array and (t as Array).size() == 3:
				_tint = Color(float(t[0]), float(t[1]), float(t[2]))
	if not env.has_meta("place_ambient"):
		return
	var a := float(env.get_meta("place_ambient")) * _scale
	if not is_equal_approx(env.ambient_light_energy, a):
		env.ambient_light_energy = a
	var c: Color = env.get_meta("place_ambient_color", env.ambient_light_color)
	var want := Color(c.r * _tint.r, c.g * _tint.g, c.b * _tint.b)
	if not env.ambient_light_color.is_equal_approx(want):
		env.ambient_light_color = want
