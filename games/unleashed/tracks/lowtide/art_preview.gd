extends "res://games/unleashed/tracks/lowtide/shortcut_preview.gd"
## Lowtide Quarter's six art pass views at chase camera height (2.2 m):
## 1 the grid, 2 the harbour straight (Waterfront), 3 the Pier hairpin,
## 4 the Works Tunnel approach, 5 the Works Tunnel inside, 6 the Boating Pond.
## Same tiers, light and off screen shots as shortcut_preview.gd:
##   godot --path <project> res://games/unleashed/tracks/lowtide/art_preview.tscn -- --tier high --shots <dir>


func _all_views() -> Array:
	var sc := {}
	for v: Array in super._all_views():
		sc[String(v[0])] = v
	var out: Array = []
	out.append(_chase("1_grid", -40.0, 26.0))
	out.append(_chase("2_harbour_straight", 1640.0, 30.0))
	out.append(_chase("3_hairpin", 1366.0, 22.0))
	var a: Array = sc["works_tunnel_approach_near"].duplicate()
	a[0] = "4_tunnel_approach"
	out.append(a)
	var b: Array = sc["works_tunnel_inside"].duplicate()
	b[0] = "5_tunnel_inside"
	out.append(b)
	var c: Array = sc["boating_pond_approach_near"].duplicate()
	c[0] = "6_pond"
	out.append(c)
	# the opening race's first minute: Foundry Row, Cooper Lane, Market Row
	out.append(_chase("7_foundry_row", 160.0, 30.0))
	out.append(_chase("8_cooper_lane", 400.0, 26.0))
	out.append(_chase("9_market_row", 690.0, 30.0))
	# one view per street with deep fronts (city.py FRONT_FN)
	out.append(_chase("10_weaver_link", 560.0, 28.0))
	out.append(_chase("11_lock_bridge", 985.0, 30.0))
	out.append(_chase("12_waterfront", 1880.0, 30.0))
	return out


func _chase(name: String, s: float, ahead: float) -> Array:
	var eye := _race(s) + Vector3.UP * EYE
	return [name, eye, _race(s + ahead) + Vector3.UP * 1.0, 65.0]
