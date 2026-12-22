extends Node
## Charge demo for the owner to play until the race display places the meter:
## the prototype scene, the Charge meter at the top, and dummy cars running
## round the grey track at a steady pace to draft, near miss and Unleash into.
## Open charge/charge_demo.tscn in the editor and press F6.
## Keys: Space drift, Shift boost, Shift+Space (or E) Unleash with 3 full cells.

const SANDBOX_SCENE := "res://games/unleashed/sandbox/sandbox.tscn"
const MAIN_SCENE := "res://games/unleashed/main.tscn"
const DummyCar := preload("res://games/unleashed/charge/dummy_car.gd")
const ChargeMeter := preload("res://games/unleashed/ui/charge_meter.gd")

## Dummy cars, their pace (m/s), spacing along the track (m) and lane offsets (m).
const DUMMY_COUNT := 3
const DUMMY_SPEED := 34.0
const DUMMY_SPACING := 120.0
const DUMMY_LANES: Array[float] = [-3.0, 3.0, 0.0]
## Seconds a taken-down dummy stops before it carries on.
const DUMMY_DOWN_TIME := 2.0

var game: Node
var meter: Control
var _dummies: Array = []
var _s: Array[float] = []
var _down: Array[float] = []


func _ready() -> void:
	var path := SANDBOX_SCENE if ResourceLoader.exists(SANDBOX_SCENE) else MAIN_SCENE
	game = (load(path) as PackedScene).instantiate()
	add_child(game)
	var layer := CanvasLayer.new()
	layer.layer = 15
	add_child(layer)
	meter = ChargeMeter.new()
	layer.add_child(meter)
	meter.call("bind", game.get("car"))
	meter.position = Vector2(30.0, 190.0)
	var track: Node = game.get("track")
	var length: float = track.get("length")
	for i in DUMMY_COUNT:
		var d := DummyCar.new()
		d.car_id = "dummy_%d" % i
		d.moving = false
		add_child(d)
		_dummies.append(d)
		_s.append(fposmod(length - 24.0 + 60.0 + i * DUMMY_SPACING, length))
		_down.append(0.0)
	var events := preload("res://games/unleashed/core/events.gd")
	events.bus().takedown.connect(_on_takedown)


func _physics_process(delta: float) -> void:
	var track: Node = game.get("track")
	var length: float = track.get("length")
	for i in _dummies.size():
		var d: Node3D = _dummies[i]
		var pace := DUMMY_SPEED
		if _down[i] > 0.0:
			_down[i] -= delta
			pace = 0.0
		_s[i] = fposmod(_s[i] + pace * delta, length)
		var pose: Transform3D = track.call("pose_at", _s[i], 0.0, DUMMY_LANES[i % DUMMY_LANES.size()])
		var ahead: Transform3D = track.call("pose_at", fposmod(_s[i] + 1.0, length), 0.0, DUMMY_LANES[i % DUMMY_LANES.size()])
		d.global_transform = pose
		d.set("velocity", (ahead.origin - pose.origin).normalized() * pace)


func _on_takedown(_attacker: String, victim: String, _cause: String) -> void:
	for i in _dummies.size():
		if _dummies[i].get("car_id") == victim:
			_down[i] = DUMMY_DOWN_TIME
