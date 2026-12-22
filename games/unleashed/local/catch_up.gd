extends Node
## The catch up handicap of local play (DESIGN.md 5B): trailing humans get the Rookie
## catch up rule, a share of pace that grows with the gap to the leading human, at
## most 3% (Light) or 6% (Strong) of top speed and launch, full at FULL_GAP_S seconds
## behind. The leading human gets nothing; computer drivers are not touched (they keep
## their difficulty's own rule). "off" does nothing.
##
##   var cu: Node = CatchUp.new()
##   cu.set("manager", manager)           # race/race_manager.gd
##   cu.set("mode", "light")              # "off" | "light" | "strong"
##   add_child(cu)
## It writes top_speed and launch_acceleration on each trailing human's car (from the
## values the car had when it started), once per physics step after the race manager.

const AMOUNT := {"off": 0.0, "light": 0.03, "strong": 0.06}
const FULL_GAP_S := 6.0
const MIN_SPEED := 20.0

var manager: Node
var mode := "off"
var _base := {}


func _init() -> void:
	name = "CatchUp"
	process_physics_priority = 10


## The extra share of pace for a gap in seconds behind the leading human (0 for the leader).
static func share(mode_name: String, gap_s: float) -> float:
	return float(AMOUNT.get(mode_name, 0.0)) * clampf(gap_s / FULL_GAP_S, 0.0, 1.0)


func _physics_process(_delta: float) -> void:
	if manager == null or mode == "off" or not AMOUNT.has(mode):
		return
	var humans: Array = manager.get("humans")
	if humans.size() < 2:
		return
	var lead := -INF
	for c: Variant in humans:
		lead = maxf(lead, float(manager.call("_progress", c)))
	for c: Variant in humans:
		var node: Node = c.node
		if node == null or not is_instance_valid(node) or not ("top_speed" in node):
			continue
		var id := str(c.id)
		if not _base.has(id):
			_base[id] = {"top": float(node.get("top_speed")), "launch": float(node.get("launch_acceleration"))}
		var gap_m := lead - float(manager.call("_progress", c))
		var speed := maxf(float(node.get("speed")) if "speed" in node else 0.0, MIN_SPEED)
		var k := 1.0 + share(mode, gap_m / speed)
		node.set("top_speed", float(_base[id]["top"]) * k)
		node.set("launch_acceleration", float(_base[id]["launch"]) * k)
