extends Node
## Keeps Terrace Pass's own exposure and light in force in a race.
## RenderProfile.apply multiplies the tier's exposure by profile
## "place_exposure", but a race re-applies the player's graphics settings
## (settings/graphics_apply.gd) with a fresh profile, which drops the place's
## factor; and a race never calls place.gd set_light, so the street light and
## the reflection keys from place.json are not set. This node (a child of the
## lighting, so it lives as long as the light) multiplies the place factor
## back in whenever the exposure is reset, and applies the place's light to the
## place once if nothing else has.

const LIGHTING := "res://games/unleashed/tracks/terrace/lighting/terrace_lighting.gd"

var env: Environment
var place_exposure := 1.0
var which := "dusk"
var _last := -1.0
var _placed := false


func _process(_delta: float) -> void:
	if env != null and not is_equal_approx(env.tonemap_exposure, _last):
		# a value we did not set: the tier's own, without the place's factor
		env.tonemap_exposure *= place_exposure
		_last = env.tonemap_exposure
	if not _placed:
		_placed = true
		for n: Node in get_tree().root.find_children("*", "Node3D", true, false):
			var sc := n.get_script() as Script
			if sc != null and sc.resource_path.ends_with("tracks/terrace/place.gd"):
				if not bool(n.get_meta("light_applied", false)):
					load(LIGHTING).call("apply_materials", n, which)
					n.set_meta("light_applied", true)
