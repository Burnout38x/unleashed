extends Node
## Which device the player is using right now: "keys", "pad" or "touch". The
## last input decides; before any, a touch screen on a phone says touch, a
## connected gamepad says pad, else keys. Hints name that device's buttons.
##
##   var dev := Devices.new(); add_child(dev); dev.current() -> "keys" | "pad" | "touch"

signal changed(device: String)

var _device := ""
## Tests set this to pin a device.
var forced := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_device = guess()


static func guess() -> String:
	if OS.has_feature("mobile") or (DisplayServer.is_touchscreen_available() and OS.has_feature("web_android")):
		return "touch"
	if not Input.get_connected_joypads().is_empty():
		return "pad"
	return "keys"


func current() -> String:
	return forced if not forced.is_empty() else _device


func set_device(d: String) -> void:
	if d != _device and d in ["keys", "pad", "touch"]:
		_device = d
		changed.emit(d)


func _input(event: InputEvent) -> void:
	set_device(of_event(event))


## The device an event comes from, or "" for one that says nothing (mouse motion, small stick noise).
static func of_event(event: InputEvent) -> String:
	if event is InputEventKey:
		return "keys"
	if event is InputEventJoypadButton:
		return "pad"
	if event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.4:
		return "pad"
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		return "touch"
	return ""
