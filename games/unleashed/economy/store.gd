extends RefCounted
## The future store, simulated. No payment, no network, no account: a function that
## would grant what a product contains once real money exists.
##
##   Store.products(catalog) -> Array of {id, name, coins, cosmetics, price_usd_cents}
##   Store.grant_product(economy, product_id, source = "store_sim", force = false) -> Dictionary {ok, reason}
## A product can grant coins and sold cosmetics. Nothing else: a product carrying any other
## key (embers, licence, tuning, stars ...) is refused whole, so the Ember rule holds even
## if a data file is edited wrongly. A product can never carry a car, a skill, a licence, Embers or
## anything else: unlock only and Odyssey cars cannot be reached from here.
## The premium switch (economy.store_enabled(), false at launch) refuses every purchase while off;
## only `force` (the admin simulated purchase, for tests) goes round it. The real store would call grant_product after a payment
## provider confirmed; the grant path stays this one.

const ALLOWED := ["name", "coins", "cosmetics", "price_usd_cents"]


static func products(catalog: RefCounted) -> Array:
	var out := []
	var all: Dictionary = catalog.prices.get("store", {}).get("products", {})
	for id in all:
		var e: Dictionary = (all[id] as Dictionary).duplicate(true)
		e["id"] = id
		out.append(e)
	return out


static func grant_product(economy: RefCounted, product_id: String, source: String = "store_sim", force: bool = false) -> Dictionary:
	if not force and not bool(economy.store_enabled()):
		return {"ok": false, "reason": "the coin store is switched off"}
	var pr: Dictionary = economy.catalog.product(product_id)
	if pr.is_empty():
		return {"ok": false, "reason": "unknown product"}
	for key in pr:
		if not ALLOWED.has(key):
			return {"ok": false, "reason": "product carries '%s'; stores grant coins and cosmetics only" % key}
	var cos: Array = pr.get("cosmetics", [])
	for cid in cos:
		var c: Dictionary = economy.catalog.cosmetic(cid)
		if c.is_empty() or not bool(c.get("sold", true)):
			return {"ok": false, "reason": "product lists a cosmetic that is not for sale"}
	var coins := int(pr.get("coins", 0))
	if coins < 0:
		return {"ok": false, "reason": "negative coins"}
	var w: RefCounted = economy.wallet
	if coins > 0 and not w.apply(coins, 0, source, "product " + product_id):
		return {"ok": false, "reason": w.last_error}
	for cid in cos:
		economy.give_cosmetic_from_store(cid, source)
	if coins == 0:
		w.log_only(source, "product " + product_id)
	return {"ok": true, "reason": ""}
