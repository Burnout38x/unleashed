extends RefCounted
## The join screen's model (DESIGN.md 5B, Input): each player presses a button on
## their device and takes the next free place. Plain logic; ui/versus/local_screen.gd
## feeds it events and draws it, tests/local_test.gd drives it directly.
##
## Devices (the names race/slot_input.gd reads):
##   "pad:<n>"      gamepad n; any button joins, B leaves. One per player, any mix.
##   "keys_left"    W A S D, Q, E, Space, Left Shift join; the set drives as slot_input.gd says.
##   "keys_right"   arrows, Right Shift, Right Ctrl, Slash, Period join.
## At most two keyboard sets (a third keyboard player is refused), at most
## max_players people in all, and a device never joins twice. The first to join is
## the host: the host's garage is the cars' source and only the host's device
## drives the menus while the screen is up.

const MAX_PLAYERS := 4
const KEY_SETS := {
	"keys_left": [KEY_W, KEY_A, KEY_S, KEY_D, KEY_Q, KEY_E, KEY_SPACE],
	"keys_right": [KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_SLASH, KEY_PERIOD, KEY_CTRL],
}
const LABELS := {"keys_left": "Keyboard, W A S D", "keys_right": "Keyboard, arrow keys"}
## Pad buttons that never join (the launcher's own).
const PAD_IGNORED: Array[int] = [JOY_BUTTON_START, JOY_BUTTON_GUIDE]

var max_players := MAX_PLAYERS
## [{slot: "p1", device: "pad:0"}], in joining order.
var players: Array = []


func _init(limit: int = MAX_PLAYERS) -> void:
	max_players = clampi(limit, 1, MAX_PLAYERS)


func count() -> int:
	return players.size()


func is_full() -> bool:
	return players.size() >= max_players


func has_device(device: String) -> bool:
	return slot_of(device) != ""


func slot_of(device: String) -> String:
	for p: Dictionary in players:
		if p["device"] == device:
			return p["slot"]
	return ""


func device_of(slot: String) -> String:
	for p: Dictionary in players:
		if p["slot"] == slot:
			return p["device"]
	return ""


func keyboards() -> int:
	var n := 0
	for p: Dictionary in players:
		if str(p["device"]).begins_with("keys_"):
			n += 1
	return n


## A device asks to join. Returns {ok, slot, reason}.
func join(device: String) -> Dictionary:
	if has_device(device):
		return {"ok": false, "slot": slot_of(device), "reason": "already in"}
	if is_full():
		return {"ok": false, "slot": "", "reason": "the screen has room for %d players" % max_players}
	if device.begins_with("keys_") and keyboards() >= 2:
		return {"ok": false, "slot": "", "reason": "two keyboard sets at most"}
	if not (device.begins_with("pad:") or KEY_SETS.has(device)):
		return {"ok": false, "slot": "", "reason": "unknown device"}
	var slot := "p%d" % (players.size() + 1)
	players.append({"slot": slot, "device": device})
	return {"ok": true, "slot": slot, "reason": ""}


## A player steps out; the players after them move up one place (the host leaving makes the next the host).
func leave(device: String) -> bool:
	for i in players.size():
		if players[i]["device"] == device:
			players.remove_at(i)
			for j in players.size():
				players[j]["slot"] = "p%d" % (j + 1)
			return true
	return false


## The set a key belongs to ("" for none); location tells the two Shifts and Ctrls apart.
static func key_set(physical_keycode: int, location: int = 0) -> String:
	if physical_keycode == KEY_SHIFT:
		return "keys_left" if location != KEY_LOCATION_RIGHT else "keys_right"
	for set_name: String in KEY_SETS:
		if physical_keycode in KEY_SETS[set_name]:
			if physical_keycode == KEY_CTRL and location != KEY_LOCATION_RIGHT:
				return ""
			return set_name
	return ""


## A key press: the device it joins, or "" for a key that is not a joining key.
func press_key(physical_keycode: int, location: int = 0) -> Dictionary:
	var set_name := key_set(physical_keycode, location)
	if set_name.is_empty():
		return {"ok": false, "slot": "", "reason": "not a joining key"}
	return join(set_name)


## A gamepad button press (device index, button): joins on any button but B and the launcher's.
func press_pad(pad: int, button: int) -> Dictionary:
	if button in PAD_IGNORED:
		return {"ok": false, "slot": "", "reason": "not a joining button"}
	var device := "pad:%d" % pad
	if button == JOY_BUTTON_B and has_device(device):
		leave(device)
		return {"ok": false, "slot": "", "reason": "left"}
	return join(device)


func host_device() -> String:
	return str(players[0]["device"]) if not players.is_empty() else ""


## True when this device may drive the menus while the join screen is up: the host's.
func drives_menus(device: String) -> bool:
	return players.is_empty() or device == host_device()


func can_start() -> bool:
	return players.size() >= 2


func label(device: String) -> String:
	if device.begins_with("pad:"):
		return "Gamepad %d" % (int(device.substr(4)) + 1)
	return str(LABELS.get(device, device))
