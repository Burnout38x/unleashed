extends RefCounted
## One gadget's behaviour (DESIGN.md section 5), made by the world from
## gadgets.json. A kind says whether a car may use it now (can_use), uses it
## (use: spawns an Item the world steps, or acts at once), says when a computer
## driver should (chance) and rebuilds an Item from a snapshot (restore).
##
## An Item is a thing in the world with a timer: a patch on the road, a mine,
## a net in flight, a tow line, a decoy. Items are plain objects stepped by
## the world once a physics step, never rigid bodies; they find cars with
## distance tests and swept lines.

const Fx := preload("res://games/unleashed/gadgets/gadget_fx.gd")
const GadgetCar := preload("res://games/unleashed/gadgets/gadget_car.gd")
const CarApi := preload("res://games/unleashed/skills/car_api.gd")

var world: Node = null
var id := ""
var def: Dictionary = {}


## A thing a gadget left in the world.
class Item extends RefCounted:
	var kind := ""
	var owner_id := ""
	var world: Node = null
	var node: Node3D = null
	var age := 0.0
	var dead := false

	func step(_delta: float) -> void:
		pass

	func snapshot() -> Dictionary:
		return {"kind": kind, "owner": owner_id, "age": age}

	func end() -> void:
		dead = true


func setup(p_world: Node, p_id: String, p_def: Dictionary) -> void:
	world = p_world
	id = p_id
	def = p_def


func num(key: String, fallback: float = 0.0) -> float:
	return float(def.get(key, fallback))


func display_name() -> String:
	return str(def.get("name", id))


## "" when the car may use it now, else why not ("no_target", "full", "unleashed", ...).
func can_use(_owner: Node3D) -> String:
	return ""


## Uses it. Returns true when it was spent.
func use(_owner: Node3D) -> bool:
	return false


## For computer drivers: {"ok": bool, "target": id, "at_human": bool}. ctx: "humans" ([ids]).
func chance(_owner: Node3D, _ctx: Dictionary) -> Dictionary:
	return {"ok": false}


## Rebuilds an Item from its snapshot (null when this kind leaves none).
func restore(_data: Dictionary) -> Item:
	return null


# --- Helpers ------------------------------------------------------------------

## Where b is in a's frame: x metres ahead along a's heading, y metres to its right.
func frame(a: Node3D, b: Node3D) -> Vector2:
	var axes := CarApi.flat_axes(a)
	var off := b.global_position - a.global_position
	off.y = 0.0
	return Vector2(off.dot(axes[0]), off.dot(axes[1]))


## Every other car and decoy a gadget could meet, nearest first by distance.
func rivals(owner: Node3D) -> Array:
	var out: Array = []
	for c: Node3D in world.cars():
		if c != owner:
			out.append(c)
	return out


func is_human(car_id: String, ctx: Dictionary) -> bool:
	return car_id in (ctx.get("humans", []) as Array)


static func yaw_basis(forward: Vector3) -> Basis:
	var f := forward
	f.y = 0.0
	f = f.normalized() if f.length() > 0.01 else Vector3.FORWARD
	return Basis.looking_at(f, Vector3.UP)


## Stands a unit tall Y axis mesh (a cylinder of height 1) on the line from a to b, stretched to its length.
static func align_y(n: Node3D, a: Vector3, b: Vector3) -> void:
	var d := b - a
	var len := d.length()
	if len < 0.001:
		n.visible = false
		return
	n.visible = true
	var y := d / len
	var x := y.cross(Vector3.UP)
	x = x.normalized() if x.length() > 0.01 else Vector3.RIGHT
	var z := x.cross(y).normalized()
	n.global_transform = Transform3D(Basis(x, y * len, z), (a + b) * 0.5)
