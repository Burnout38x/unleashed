extends RefCounted
## The capped pool of loose parts (S7; DESIGN.md section 10 "Loose parts" and
## the opponent table): at most cap(tier) parts in the world at once, of which
## the cars that are not a camera's car may hold at most half. When the pool
## is full the oldest part of the same kind (camera or other) is taken away
## first, so the newest crash always shows. Static: one pool for the scene.

const CAPS := {"low": 6, "medium": 12, "high": 48, "ultra": 48, "apex": 64}

static var _pieces: Array = []   # [{node: WeakRef, camera: bool}] oldest first
static var tier := "high"
## Most parts ever alive at once since the last clear (tests).
static var peak := 0


static func cap(t: String = "") -> int:
	return int(CAPS.get(tier if t.is_empty() else t, 48))


static func active(camera_only: int = -1) -> int:
	_prune()
	if camera_only < 0:
		return _pieces.size()
	var n := 0
	for p: Dictionary in _pieces:
		if bool(p["camera"]) == (camera_only == 1):
			n += 1
	return n


## Makes room for one part and says whether it may be added. Frees the oldest
## part when the pool (or the other cars' half) is full.
static func reserve(camera: bool) -> bool:
	_prune()
	var c := cap()
	if c <= 0:
		return false
	if not camera:
		var others_cap := c / 2
		if others_cap <= 0:
			return false
		if active(0) >= others_cap:
			_drop_oldest(false)
	if _pieces.size() >= c:
		if not _drop_oldest(camera):
			_drop_oldest(not camera)
	return _pieces.size() < c


static func add(node: Node, camera: bool) -> void:
	_pieces.append({"node": weakref(node), "camera": camera})
	peak = maxi(peak, _pieces.size())


static func remove(node: Node) -> void:
	for i in range(_pieces.size() - 1, -1, -1):
		if (_pieces[i]["node"] as WeakRef).get_ref() == node:
			_pieces.remove_at(i)


static func clear() -> void:
	for p: Dictionary in _pieces:
		var n: Object = (p["node"] as WeakRef).get_ref()
		if n != null and is_instance_valid(n):
			(n as Node).queue_free()
	_pieces.clear()
	peak = 0


static func _drop_oldest(camera: bool) -> bool:
	for i in _pieces.size():
		if bool(_pieces[i]["camera"]) == camera:
			var n: Object = (_pieces[i]["node"] as WeakRef).get_ref()
			_pieces.remove_at(i)
			if n != null and is_instance_valid(n):
				var node := n as Node
				if node.is_inside_tree():
					node.get_parent().remove_child(node)
				node.queue_free()
			return true
	return false


static func _prune() -> void:
	for i in range(_pieces.size() - 1, -1, -1):
		var n: Object = (_pieces[i]["node"] as WeakRef).get_ref()
		if n == null or not is_instance_valid(n) or (n as Node).is_queued_for_deletion():
			_pieces.remove_at(i)
