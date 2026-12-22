extends RefCounted
## The one place the race asks for a car's look (DESIGN.md, "Opponent cars
## (owner's rule, 2026-12-14)"). Until S12 delivers cars/car_look.gd every car
## shows Blade's model, the same file scripts/car.gd loads (its CAR_MODEL).
## When S12 lands, model_path() is the one line to change (or it asks
## car_look.gd, which this file already prefers when it exists).
##
##   const CarModel := preload("res://games/unleashed/race/car_model.gd")
##   var holder: Node3D = CarModel.build(parent, car_id, 0.0, false)   # null = no model (headless fallback)

const SHARED_LOOK := "res://games/unleashed/cars/car_look.gd"
const FALLBACK_MODEL := "res://games/unleashed/models/car.glb"
## Body length the model is scaled to (scripts/car.gd uses the same 4.2 m).
const LENGTH := 4.2
const BODY_NAME := "Body"


## Path of the model for a car id and role ("camera", "near", "far").
static func model_path(car_id: String = "blade", role: String = "camera", tier: String = "high") -> String:
	var look := shared_look()
	if look != null:
		return str(look.call("model_path", car_id, role, tier))
	return FALLBACK_MODEL


## S12's loader (cars/car_look.gd) when it is in the game, else null.
static func shared_look() -> Script:
	if not ResourceLoader.exists(SHARED_LOOK):
		return null
	var look: Script = load(SHARED_LOOK)
	return look if look != null and look.has_method("make") else null


## True when the file is there and its import has been made (a fresh copy of
## the game run headless before the editor imported it has only the .import).
static func loadable(path: String) -> bool:
	if not ResourceLoader.exists(path):
		return false
	var cfg := ConfigFile.new()
	if cfg.load(path + ".import") != OK:
		return true
	var target := str(cfg.get_value("remap", "path", ""))
	return target.is_empty() or FileAccess.file_exists(target)


## Builds the car's look under parent: S12's CarLook.make(car_id, role, tier)
## when it is there and its model can load, else Blade's model placed exactly
## as scripts/car.gd places it (nose to -Z, 4.2 m long). Tyres sit `ground_y`
## below the parent's origin. cast_shadow false on the fallback model: no shadow.
## Returns the holder (named "Body", meta "model_path"), or null when nothing
## can load (headless tests then draw boxes).
static func build(parent: Node3D, car_id: String, ground_y: float, cast_shadow: bool, role: String = "far",
		tier: String = "high") -> Node3D:
	var look := shared_look()
	if look != null and loadable(model_path(car_id, role, tier)):
		var made: Node3D = look.call("make", car_id, role, tier)
		if made != null and made.get_node_or_null("Model") != null:
			var holder := Node3D.new()
			holder.name = BODY_NAME
			holder.set_meta("model_path", str(made.get_meta("model_path", model_path(car_id, role, tier))))
			holder.set_meta("car_look", true)
			holder.position = Vector3(0.0, ground_y, 0.0)
			parent.add_child(holder)
			holder.add_child(made)
			return holder
		if made != null:
			made.free()
	var path := FALLBACK_MODEL
	if not loadable(path):
		return null
	var scene := load(path) as PackedScene
	if scene == null:
		return null
	var model := scene.instantiate() as Node3D
	if model == null:
		return null
	var holder := Node3D.new()
	holder.name = BODY_NAME
	holder.set_meta("model_path", path)
	parent.add_child(holder)
	holder.add_child(model)
	var box := _bounds(model, Transform3D.IDENTITY)
	if box.size.z <= 0.0:
		return holder
	var s := LENGTH / box.size.z
	var centre := box.get_center()
	holder.transform = Transform3D(Basis(Vector3.UP, PI).scaled(Vector3(s, s, s)), Vector3(0.0, ground_y, 0.0))
	model.position = Vector3(-centre.x, -box.position.y, -centre.z)
	if not cast_shadow:
		_no_shadow(model)
	return holder


## The CarLook root inside a holder (null for the fallback model).
static func look_of(holder: Node3D) -> Node3D:
	if holder == null or not holder.has_meta("car_look"):
		return null
	return holder.get_child(0) as Node3D


## True when any mesh under root is a primitive (box, cylinder, sphere...): the
## race test's check that no car body is drawn from primitives.
static func has_primitive(root: Node) -> bool:
	if root is MeshInstance3D and (root as MeshInstance3D).mesh is PrimitiveMesh \
			and not (root as Node).has_meta("not_body"):
		return true
	for child in root.get_children():
		if has_primitive(child):
			return true
	return false


static func _no_shadow(root: Node) -> void:
	if root is GeometryInstance3D:
		(root as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for child in root.get_children():
		_no_shadow(child)


static func _bounds(node: Node, parent: Transform3D) -> AABB:
	var xf := parent
	if node is Node3D:
		xf = parent * (node as Node3D).transform
	var out := AABB()
	var have := false
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		out = xf * (node as MeshInstance3D).mesh.get_aabb()
		have = true
	for child in node.get_children():
		var b := _bounds(child, xf)
		if b.size != Vector3.ZERO:
			out = b if not have else out.merge(b)
			have = true
	return out
