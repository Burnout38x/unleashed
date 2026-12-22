extends "res://games/unleashed/ui/menus/screen.gd"
## Shop: cars (an Ember licence first, then coins) and looks (coins). Every
## buy goes through the economy slice's one purchase function, after a Buy or
## Cancel question. Without the economy slice the shop says it is not open yet.

const Data := preload("res://games/unleashed/ui/menus/game_data.gd")

const TAB_NAMES := {"cars": "Cars", "looks": "Looks", "store": "Store"}

var tab := "cars"
var tabs: Array = ["cars", "looks"]   # "store" joins only while the coin store is switched on
var _tabs := {}
var _bar: HBoxContainer
var _list: VBoxContainer
var _first: Control


func build() -> void:
	var b := make_page("Shop", "")
	_bar = HBoxContainer.new()
	_bar.add_theme_constant_override("separation", 10)
	b.add_child(_bar)
	_list = make_list(b, 10)
	refresh()


func has_tabs() -> bool:
	return true


func on_tab(dir: int) -> void:
	_set_tab(tabs[posmod(tabs.find(tab) + dir, tabs.size())])
	if _first != null:
		_first.grab_focus()


func first_focus() -> Control:
	return _first if _first != null else back_button


func _set_tab(t: String) -> void:
	tab = t
	refresh()


func _sync_tabs() -> void:
	tabs = ["cars", "looks"]
	if not Data.store_products().is_empty():
		tabs.append("store")
	if not tabs.has(tab):
		tab = "cars"
	if _tabs.keys() == tabs:
		return
	for c in _bar.get_children():
		_bar.remove_child(c)
		c.queue_free()
	_tabs.clear()
	for t: String in tabs:
		var button := Look.button(TAB_NAMES[t], Look.TEXT_BODY)
		button.name = "Tab_" + t
		button.custom_minimum_size = Vector2(120, 52)
		button.pressed.connect(func() -> void: _set_tab(t))
		_bar.add_child(button)
		_tabs[t] = button


func refresh() -> void:
	_sync_tabs()
	var focused_name := ""
	var f := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if f != null and _list.is_ancestor_of(f):
		focused_name = f.name
	for t: String in _tabs:
		var on := t == tab
		Look.mark_tab(_tabs[t] as Button, on)
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	_first = null
	var w := Data.wallet()
	subtitle_label.text = "%d coins  ·  %d Embers" % [w["coins"], w["embers"]] if w["live"] else "Closed"
	if not w["live"]:
		_list.add_child(coming_note("The shop opens with the economy build. Cars need coins and an Ember licence; Embers are earned only by driving."))
	if tab == "cars":
		for car: Dictionary in Data.for_sale():
			var id: String = car["id"]
			var line := ""
			if Data.owns("car", id):
				line = "Owned"
			elif not Data.owns("licence", id):
				line = "Licence %d Embers, then %d coins" % [car["licence_embers"], car["coins"]]
			else:
				line = "Licensed  ·  %d coins" % car["coins"]
			_add(make_tile("%s  ·  %s" % [car["name"], String(car["level"]).capitalize()], line, false, "garage"), "Car_" + id, func() -> void: _buy_car(car))
	elif tab == "store":
		for product: Dictionary in Data.store_products():
			var cents := int(product.get("price_usd_cents", 0))
			var line := "%d coins  ·  $%d.%02d" % [int(product.get("coins", 0)), cents / 100, cents % 100]
			_add(make_tile(String(product.get("name", product["id"])), line, false, "coin"), "Store_" + String(product["id"]), func() -> void: _buy_product(product))
	else:
		var items := Data.cosmetics()
		if items.is_empty() and w["live"]:
			_list.add_child(coming_note("No looks on sale right now."))
		for item: Dictionary in items:
			var owned := Data.owns("cosmetic", item["id"])
			var line := "Owned" if owned else "%d coins" % item["coins"]
			_add(make_tile("%s" % item["name"], "%s  ·  %s" % [String(item["kind"]).replace("_", " ").capitalize(), line], false, "shop"),
					"Look_" + String(item["id"]), func() -> void: _buy("cosmetic", item["id"], item["name"], "%d coins" % item["coins"]))
	if not focused_name.is_empty() and _list.has_node(focused_name):
		app.call("focus_later", _list.get_node(focused_name))


func _add(tile: Button, tile_name: String, action: Callable) -> void:
	tile.name = tile_name
	tile.pressed.connect(action)
	_list.add_child(tile)
	if _first == null:
		_first = tile


func _buy_car(car: Dictionary) -> void:
	var id: String = car["id"]
	if Data.owns("car", id):
		app.call("notice", "%s is yours" % car["name"], "Pick it in the Garage.", "", Callable(), "reward")
	elif not Data.owns("licence", id):
		_buy("licence", id, "%s licence" % car["name"], "%d Embers" % car["licence_embers"])
	else:
		_buy("car", id, car["name"], "%d coins" % car["coins"])


func _buy_product(product: Dictionary) -> void:
	var cents := int(product.get("price_usd_cents", 0))
	var cost := "$%d.%02d" % [cents / 100, cents % 100]
	app.call("notice", "Buy %s?" % product["name"], "It costs %s (simulated, nothing is charged)." % cost, "Buy", func() -> void:
		var result := Data.store_grant(String(product["id"]))
		if bool(result.get("ok", false)):
			refresh()
			app.call("notice", "%s is yours" % product["name"], "Added to your wallet.", "", Callable(), "purchase")
		else:
			app.call("notice", "Could not buy %s" % product["name"], String(result.get("reason", "")).capitalize() + ".", "", Callable(), "error"))


func _buy(kind: String, id: String, item_name: String, cost: String) -> void:
	var reason := Data.why_not(kind, id)
	if not reason.is_empty():
		app.call("notice", "Not yet: %s" % item_name, reason.capitalize() + ".", "", Callable(), "error")
		return
	app.call("notice", "Buy %s?" % item_name, "It costs %s." % cost, "Buy", func() -> void:
		var result := Data.purchase(kind, id)
		if bool(result.get("ok", false)):
			refresh()
			app.call("notice", "%s is yours" % item_name, "Bought for %s." % cost, "", Callable(), "purchase")
		else:
			app.call("notice", "Could not buy %s" % item_name, String(result.get("reason", "")).capitalize() + ".", "", Callable(), "error"))


func relayout(area: Vector2, narrow: bool) -> void:
	super.relayout(area, narrow)
	var side := 16.0 if narrow else maxf(56.0, (area.x - 900.0) * 0.5)
	page.add_theme_constant_override("margin_left", int(side))
	page.add_theme_constant_override("margin_right", int(side))
