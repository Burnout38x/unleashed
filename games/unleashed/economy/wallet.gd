extends RefCounted
## Coins and Embers, and the ledger (last 50 entries). The only code that changes a balance.
##
## One rule above all: Embers only ever rise through add_embers_driving(), whose source
## must be on the driving whitelist in rewards.json (never "admin", "store_sim", ...).
## Spending can lower Embers; nothing else can raise them, except the admin door
## (apply_admin), which exists only to be called from the removable admin code.
##
##   w.coins(), w.embers()
##   w.apply(dcoins, dembers, source, what) -> bool    atomic; false when it would go below 0,
##                                                     or would raise Embers from a non driving source
##   w.log_only(source, what)                          a ledger line with no money moved
## Ledger entry: {t (unix), src, what, c (coin delta), e (ember delta), bc, be (balances after)}
## Emits Events.bus().wallet_changed(coins, embers, source) after every change.

const Events := preload("res://games/unleashed/core/events.gd")
const Profile := preload("res://games/unleashed/progress/profile.gd")

var profile: RefCounted
var catalog: RefCounted
var last_error := ""
var autosave := true


func _init(p_profile: RefCounted, p_catalog: RefCounted) -> void:
	profile = p_profile
	catalog = p_catalog


func coins() -> int:
	return int(profile.data["wallet"]["coins"])


func embers() -> int:
	return int(profile.data["wallet"]["embers"])


## The normal door. Raising Embers needs a driving source.
func apply(dcoins: int, dembers: int, source: String, what: String) -> bool:
	return _apply(dcoins, dembers, source, what, false)


## The admin door: may raise Embers (test only, design section 6). Called by Economy.admin_*.
func apply_admin(dcoins: int, dembers: int, what: String) -> bool:
	return _apply(dcoins, dembers, "admin", what, true)


func _apply(dc: int, de: int, source: String, what: String, admin: bool) -> bool:
	last_error = ""
	if source.is_empty():
		last_error = "no source"
		return false
	if absi(dc) > Profile.MAX_AMOUNT or absi(de) > Profile.MAX_AMOUNT:
		last_error = "amount too large"
		return false
	if de > 0:
		if admin:
			pass
		elif source == "admin" or not catalog.is_ember_source(source):
			last_error = "Embers can only be earned by driving (source '%s')" % source
			return false
	var nc := coins() + dc
	var ne := embers() + de
	if nc < 0:
		last_error = "not enough coins"
		return false
	if ne < 0:
		last_error = "not enough Embers"
		return false
	if nc > Profile.MAX_AMOUNT or ne > Profile.MAX_AMOUNT:
		last_error = "balance limit reached"
		return false
	profile.data["wallet"]["coins"] = nc
	profile.data["wallet"]["embers"] = ne
	_log(source, what, dc, de)
	_done(source)
	return true


func log_only(source: String, what: String) -> void:
	_log(source, what, 0, 0)
	_done(source)


func _log(source: String, what: String, dc: int, de: int) -> void:
	var ledger: Array = profile.data["ledger"]
	ledger.append({"t": int(Time.get_unix_time_from_system()), "src": source, "what": what,
			"c": dc, "e": de, "bc": coins(), "be": embers()})
	while ledger.size() > Profile.LEDGER_MAX:
		ledger.pop_front()


func _done(source: String) -> void:
	if autosave:
		profile.save()
	Events.bus().wallet_changed.emit(coins(), embers(), source)
